pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n // caelestia4: Tr, which holds the one language setting
import qs.modules.common

Singleton {
    id: root

    property var translations: ({})
    property var generatedTranslations: ({})
    property var availableLanguages: ["en_US"]
    property var availableGeneratedLanguages: []
    property var allAvailableLanguages: {
        const combined = new Set([...root.availableLanguages, ...root.availableGeneratedLanguages]);
        return Array.from(combined).sort();
    }
    property bool isScanning: scanLanguagesProcess.running
    property bool isLoading: false
    property string translationKeepSuffix: "/*keep*/"
    property string translationsDir: Quickshell.shellPath("translations")
    property string generatedTranslationsDir: Directories.shellConfig + "/translations"

    // caelestia4: one language for the whole shell: c:general.language, as Caelestia's Tr resolves it (language.ui is its
    // copy, see ServiceLoader). Always a full name such as "ja_JP". With no catalogue for the system's language Tr.language
    // is empty and the system's own name counts, so end-4's extra languages still work. A name without a file here takes
    // the file of the same language (es_ES reads es_MX), so the parts of the shell never differ more than they have to
    readonly property string languageCode: {
        const wanted = Tr.language || Tr.locale.name;
        const files = root.allAvailableLanguages;
        if (files.includes(wanted))
            return wanted;
        const lang = wanted.split("_")[0];
        if (lang === "zh") // never the other script
            return /Hant|TW|HK|MO/.test(wanted) ? "zh_TW" : "zh_CN";
        if (lang === "en" || lang === "C" || lang === "")
            return "en_US";
        return files.find(f => f.split("_")[0] === lang) ?? wanted;
    }

    // caelestia4: dates, times and lengths of time in the chosen language, for both halves of the shell. Qt.locale() is
    // the system's and never changes while the shell runs, so nothing shown to the user should use it. All of these
    // read the locale, so a binding that calls them follows a change of language
    //
    // The system's own locale object has the name of LANG but the names, the order and AM/PM of LC_TIME: with
    // LANG=ja_JP and LC_TIME=en_US the Japanese patterns below would say "12月24日Thursday". When the two are different
    // languages the dates are LC_TIME's altogether, as in every other program
    readonly property var locale: {
        const shell = Tr.locale;
        const time = /^[A-Za-z_]+/.exec(Quickshell.env("LC_ALL") || Quickshell.env("LC_TIME") || Quickshell.env("LANG") || "")?.[0];
        if (!time || shell.name !== Qt.locale().name) // a language of its own, chosen in the settings
            return shell;
        const own = Qt.locale(time);
        return own.name.split("_")[0] === shell.name.split("_")[0] ? shell : own;
    }
    readonly property int firstDayOfWeek: root.locale.firstDayOfWeek % 7 // 0 = Sunday

    // The language's own order of day, month and year, as Qt date patterns. Japanese, Korean and Chinese count their
    // months, so they have their own patterns; every other language's come from its long date (Qt's, from CLDR)
    readonly property var datePatterns: {
        const lang = root.locale.name.split("_")[0];
        const full = root.locale.dateFormat(Locale.LongFormat);
        if (lang === "ja")
            return {
                full: full,
                monthYear: "yyyy年M月",
                monthDay: "M月d日",
                weekdayMonthDay: "M月d日dddd",
                weekdayMonthDayShort: "M月d日(ddd)",
                numeric: "M/d",
                numericWeekday: "M月d日(ddd)",
                numericYear: "yyyy/MM/dd"
            };
        if (lang === "ko")
            return {
                full: full,
                monthYear: "yyyy년 M월",
                monthDay: "M월 d일",
                weekdayMonthDay: "M월 d일 dddd",
                weekdayMonthDayShort: "M월 d일 (ddd)",
                numeric: "M/d",
                numericWeekday: "M월 d일 (ddd)",
                numericYear: "yyyy/MM/dd"
            };
        if (lang === "zh")
            return {
                full: full,
                monthYear: "yyyy年M月",
                monthDay: "M月d日",
                // as the region's long date has it: with a space in Taiwan, without one elsewhere
                weekdayMonthDay: full.includes(" dddd") ? "M月d日 dddd" : "M月d日dddd",
                weekdayMonthDayShort: "M月d日 ddd",
                numeric: "M/d",
                numericWeekday: "M月d日 ddd",
                numericYear: "yyyy/MM/dd"
            };

        const yearFirst = full.startsWith("y");
        // "dddd, MMMM d, yyyy" -> "dddd, MMMM d"; also the words around the year ('de' yyyy, yyyy 'г'.)
        const noYear = yearFirst ? full.replace(/^y+\.?\s*('[^']*'\.?\s*)?/, "") : full.replace(/[\s,،]*('[^']*'\s*)?y+(\s*'[^']*'\.?)?/, "");
        const noDay = noYear.replace(/^dddd(\s*'[^']*')?[\s,،]*/, "").replace(/[\s,،]*dddd$/, "");
        const shorter = p => p.replace(/dddd/, "ddd").replace(/MMMM/, "MMM").replace(/\s*'de'\s*/g, " ");
        const monthFirst = noDay.indexOf("M") < noDay.indexOf("d");
        return {
            full: full,
            monthYear: "", // needs the month's name on its own (see formatDate)
            monthDay: noDay,
            monthDayShort: shorter(noDay),
            weekdayMonthDay: noYear,
            weekdayMonthDayShort: shorter(noYear),
            numeric: monthFirst ? "MM/dd" : "dd/MM",
            numericWeekday: monthFirst ? "ddd, MM/dd" : "ddd, dd/MM",
            numericYear: yearFirst ? "yyyy-MM-dd" : monthFirst ? "MM/dd/yyyy" : "dd/MM/yyyy"
        };
    }

    // kind: "monthYear", "monthYearShort", "monthDay", "monthDayShort", "weekdayMonthDay", "weekdayMonthDayShort", "full",
    // "weekday", "weekdayShort", "weekdayNarrow" (room for two Latin letters or one CJK character), "month", "monthShort"
    function formatDate(date, kind) {
        const loc = root.locale;
        const d = new Date(date);
        if (isNaN(d.getTime()))
            return "";
        const patterns = root.datePatterns;
        switch (kind) {
        case "weekday":
            return loc.standaloneDayName(d.getDay(), Locale.LongFormat);
        case "weekdayShort":
            // Chinese: the day alone (四) is the narrow form; the short one keeps its 周 / 週
            return loc.standaloneDayName(d.getDay(), Locale.ShortFormat);
        case "weekdayNarrow":
            {
                // Qt's narrow name is one letter in most languages (T for Tuesday and Thursday), and the first two
                // letters of the short name are "Th" on six days in Vietnamese: take whichever tells the days apart
                const narrow = loc.dayName(d.getDay(), Locale.NarrowFormat);
                const short_ = loc.dayName(d.getDay(), Locale.ShortFormat);
                if (/^(ja|ko|zh)/.test(loc.name) || narrow.length > 1)
                    return narrow;
                return short_.slice(0, 2);
            }
        case "month":
            return loc.standaloneMonthName(d.getMonth(), Locale.LongFormat);
        case "monthShort":
            return loc.standaloneMonthName(d.getMonth(), Locale.ShortFormat);
        case "monthYear":
        case "monthYearShort":
            {
                if (patterns.monthYear)
                    return loc.toString(d, patterns.monthYear);
                // The month's own form: "декабрь", not the "декабря" that goes with a day
                const month = loc.standaloneMonthName(d.getMonth(), kind === "monthYear" ? Locale.LongFormat : Locale.ShortFormat);
                const year = loc.toString(d, "yyyy");
                if (patterns.full.startsWith("y"))
                    return `${year} ${month}`;
                if (loc.name.startsWith("vi"))
                    return `${month}, ${year}`; // "Tháng 12, 2026": two numbers side by side read as one
                return kind === "monthYear" && patterns.full.includes("'de' y") ? `${month} de ${year}` : `${month} ${year}`;
            }
        case "monthDay":
        case "monthDayShort":
        case "weekdayMonthDay":
        case "weekdayMonthDayShort":
        case "full":
            // Japanese, Korean and Chinese have one form for the long and the short month
            return loc.toString(d, patterns[kind] ?? patterns.monthDay);
        }
        console.warn(`[Translation] formatDate: unknown kind ${kind}`);
        return loc.toString(d, patterns.full);
    }

    // A date written with a pattern from the settings (time.dateFormat and its two neighbours; Nexus shows its choices
    // with this too, so the menu and the clocks agree). The shipped defaults mean "the order of the language", as
    // config.json holds them whether or not the user ever chose them. The other choices with a month name are turned
    // round for Japanese, Korean and Chinese, where "24 12月" is never right. Anything else is used as it is
    function formatPattern(date, pattern) {
        const loc = root.locale;
        const patterns = root.datePatterns;
        let p = String(pattern ?? "");
        if (p === "ddd, dd/MM")
            p = patterns.numericWeekday;
        else if (p === "dd/MM")
            p = patterns.numeric;
        else if (/^(ja|ko|zh)/.test(loc.name)) {
            if (p === "dddd, d MMMM")
                p = patterns.weekdayMonthDay;
            else if (p === "d MMM yyyy")
                p = patterns.full.replace(/\s*dddd$/, "");
            else if (p === "d MMM" || p === "MMM d")
                p = patterns.monthDay;
        }
        return loc.toString(date, p);
    }

    // The clock setting (time.format, "hh:mm" or "h:mm AP") as its parts, for clocks that draw the marker on their own.
    // marker is empty with the 24-hour clock; markerFirst: 午後3:04, 오후 3:04, but 3:04 PM
    function timeParts(date) {
        const loc = root.locale;
        const format = Config.options?.time?.format || "hh:mm";
        const token = /ap/i.exec(format)?.[0] ?? "";
        const markerFirst = /^(ja|ko|zh)/.test(loc.name);
        if (!token)
            return {
                time: loc.toString(date, format),
                marker: "",
                markerFirst: markerFirst
            };
        const hours = date.getHours();
        // Without the marker Qt writes 24-hour hours, so it gets a date whose hour is already the 12-hour one
        const shown = new Date(2000, 0, 1, hours % 12 || 12, date.getMinutes(), date.getSeconds());
        const name = hours >= 12 ? loc.pmText : loc.amText;
        return {
            time: loc.toString(shown, format.replace(/\s*ap\s*/i, "")),
            marker: token === "AP" ? name.toUpperCase() : token === "ap" ? name.toLowerCase() : name,
            markerFirst: markerFirst
        };
    }

    function formatTime(date) {
        const parts = root.timeParts(date);
        if (!parts.marker)
            return parts.time;
        if (!parts.markerFirst)
            return `${parts.time} ${parts.marker}`;
        // Korean writes a space after it, Japanese and Chinese don't
        return root.locale.name.startsWith("ko") ? `${parts.marker} ${parts.time}` : parts.marker + parts.time;
    }

    // A moment of the days around now: the time alone today, else the weekday too
    function formatDayTime(date) {
        const time = root.formatTime(date);
        return date.toDateString() === new Date().toDateString() ? time : `${root.formatDate(date, "weekdayShort")} ${time}`;
    }

    // An hour alone, for a row of them: "14:00" with the 24-hour clock, else "2 PM", 午後2時, 오후 2시
    function formatHour(date) {
        const parts = root.timeParts(date);
        if (!parts.marker)
            return root.locale.toString(date, "hh:00");
        const hour = date.getHours() % 12 || 12;
        if (!parts.markerFirst)
            return `${hour} ${parts.marker}`;
        const lang = root.locale.name;
        if (lang.startsWith("ko"))
            return `${parts.marker} ${hour}시`;
        // Japanese and traditional Chinese write 時, simplified Chinese 时
        return parts.marker + hour + (lang.startsWith("ja") || /Hant|TW|HK|MO/.test(lang) ? "時" : "时");
    }

    // A length of time, its `parts` largest units (2 when left out, at most 3), without the ones that are zero:
    // "2 d 3 h", "2日3時間". Whole patterns, so a language can leave out the spaces between them
    function duration(seconds, parts) {
        const total = Math.max(0, Math.floor(Number(seconds) || 0));
        const n = [Math.floor(total / 86400), Math.floor(total / 3600) % 24, Math.floor(total / 60) % 60, total % 60];
        const start = n[0] ? 0 : n[1] ? 1 : n[2] || !total ? 2 : 3;
        const end = start + Math.max(1, Math.min(3, parts ?? 2));
        const [d, h, m, s] = n.map((v, i) => i >= start && i < end ? v : 0);
        if (d && h && m)
            return root.tr("%1 d %2 h %3 min").arg(d).arg(h).arg(m);
        if (d && h)
            return root.tr("%1 d %2 h").arg(d).arg(h);
        if (d && m)
            return root.tr("%1 d %2 min").arg(d).arg(m);
        if (d)
            return root.tr("%1 d").arg(d);
        if (h && m && s)
            return root.tr("%1 h %2 min %3 s").arg(h).arg(m).arg(s);
        if (h && m)
            return root.tr("%1 h %2 min").arg(h).arg(m);
        if (h && s)
            return root.tr("%1 h %2 s").arg(h).arg(s);
        if (h)
            return root.tr("%1 h").arg(h);
        if (m && s)
            return root.tr("%1 min %2 s").arg(m).arg(s);
        if (s)
            return root.tr("%1 s").arg(s);
        return root.tr("%1 min").arg(m);
    }

    TranslationScanner {
        id: scanLanguagesProcess
        translationsDir: root.translationsDir
        onLanguagesScanned: (languages) => {
            root.availableLanguages = [...languages];
        }
    }

    TranslationScanner {
        id: scanGeneratedLanguagesProcess
        translationsDir: root.generatedTranslationsDir
        fallbackLanguages: [] // caelestia4: the folder is usually not there at all
        onLanguagesScanned: (languages) => {
            root.availableGeneratedLanguages = [...languages];
            generatedTranslationFileView.reread();
        }
    }

    onLanguageCodeChanged: {
        print("[Translation] Language changed to", root.languageCode);
        translationFileView.languageCode = root.languageCode;
        generatedTranslationFileView.languageCode = root.languageCode;
        translationFileView.reread();
        generatedTranslationFileView.reread();
    }

    TranslationReader {
        id: translationFileView
        translationsDir: root.translationsDir
        languageCode: root.languageCode
        onContentLoaded: (data) => {
            root.translations = data;
            root.isLoading = false;
        }
    }

    TranslationReader {
        id: generatedTranslationFileView
        translationsDir: root.generatedTranslationsDir
        languageCode: root.languageCode
        available: root.availableGeneratedLanguages
        onContentLoaded: (data) => {
            root.generatedTranslations = data;
            root.isLoading = false;
        }
    }

    function tr(text) {
        // Special cases
        if (!text) return "";
        var key = text.toString();
        if (root.isLoading || (!root?.translations?.hasOwnProperty(key) && !root?.generatedTranslations?.hasOwnProperty(key)))
            return key;
        
        // Normal cases
        var translation = root.translations[key] || root.generatedTranslations[key] || key;
        // print(key, "-> [", root.translations[key], root.generatedTranslations[key], key, "] ->", translation);
        if (translation.endsWith(root.translationKeepSuffix)) {
            translation = translation.substring(0, translation.length - root.translationKeepSuffix.length).trim();
        }
        return translation;
    }

    component TranslationScanner: Process {
        id: translationScanner
        required property string translationsDir
        property var fallbackLanguages: ["en_US"]
        signal languagesScanned(var languages)

        command: ["find", translationScanner.translationsDir, "-name", "*.json", "-exec", "basename", "{}", ".json", ";"]
        running: true

        stdout: StdioCollector {
            id: languagesCollector
            onStreamFinished: {
                const output = languagesCollector.text;
                const files = output.trim().split('\n').map(f => f.trim()).filter(f => f.length > 0);
                translationScanner.languagesScanned(files);
            }
        }

        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) {
                translationScanner.languagesScanned(translationScanner.fallbackLanguages);
            }
        }
    }

    component TranslationReader: FileView {
        id: translationReader
        required property string translationsDir
        property string languageCode: root.languageCode
        // caelestia4: the languages found in translationsDir (null = not checked). A language not there isn't read,
        // so a missing file doesn't log "Read of ... failed: File does not exist"
        property var available: null
        signal contentLoaded(var data)

        function reread() { // Proper reload in case the file was incorrect before
            translationReader.path = "";
            if (translationReader.available !== null && !translationReader.available.includes(translationReader.languageCode)) {
                translationReader.contentLoaded({});
                return;
            }
            translationReader.path = `${translationReader.translationsDir}/${translationReader.languageCode}.json`;
            translationReader.reload();
        }
        path: ""

        onLoaded: {
            var textContent = "";
            try {
                textContent = text();
                var jsonData = JSON.parse(textContent);
                translationReader.contentLoaded(jsonData);
            } catch (e) {
                console.log("[Translation] Failed to load translations:", e);
                translationReader.contentLoaded({});
            }
        }
        onLoadFailed: error => {
            translationReader.contentLoaded({});
        }
    }
}
